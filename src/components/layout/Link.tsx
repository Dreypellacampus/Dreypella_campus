import type { AnchorHTMLAttributes, MouseEvent } from 'react';
import { navigate, withBasePath } from '@/lib/navigation';

interface LinkProps extends Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href'> {
  to: string;
}

export default function Link({ to, onClick, children, ...rest }: LinkProps) {
  const handleClick = (event: MouseEvent<HTMLAnchorElement>) => {
    onClick?.(event);
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey) return;
    event.preventDefault();
    navigate(to);
  };

  return (
    <a href={withBasePath(to)} onClick={handleClick} {...rest}>
      {children}
    </a>
  );
}
